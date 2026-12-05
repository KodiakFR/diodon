// ignore_for_file: use_build_context_synchronously
import 'package:diodon/bloc/connection_bloc.dart';
import 'package:diodon/entities/dive_group.dart';
import 'package:diodon/entities/participant.dart';
import 'package:diodon/entities/weekend.dart';
import 'package:diodon/services/isar_service.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';

import '../entities/dive.dart';
import '../views/PDF/pdf.dart';

class HomeBloc extends Cubit<Home> {
  HomeBloc(Home initialState) : super(initialState);
  final IsarService isarService = IsarService();

  void addWeekends(List<Weekend> weekends) {
    state.weekends = weekends;
    emit(state);
  }

  void removeWeekend(Weekend weekend) async {
    bool result = await isarService.deleteWeekend(weekend);
    if (result == true) {
      Home newState = state.copyWith(weekends: state.weekends);
      newState.weekends!.remove(weekend);
      emit(newState);
    }
  }

  Future<Object> saveFile(
      BuildContext context, Weekend weekend, Dive dive) async {
    bool isValided = false;
    final ConnexionBloc userBloc = BlocProvider.of<ConnexionBloc>(context);
    List<Participant> participants =
        await isarService.getParticipantsFromWeekend(weekend.id!);
    for (var participant in participants) {
      if (participant.type!.isEmpty ||
          participant.firstName!.isEmpty ||
          participant.name!.isEmpty) {
        return ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
            "Le nom ou le prénom ou le type de certains participants ne sont pas renseignés",
            textAlign: TextAlign.center,
          ),
          backgroundColor: Colors.red,
        ));
      }
      if ((participant.type == 'Plongeur' || participant.type == "Encadrant") &&
          (participant.diveLevel!.isEmpty || participant.aptitude!.isEmpty)) {
        return ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
            "L'aptitude ou le niveau de certain plongeurs ou encadrants ne sont pas renseigné",
            textAlign: TextAlign.center,
          ),
          backgroundColor: Colors.red,
        ));
      }
    }

    if (dive.divingSite.isEmpty ||
        dive.boat.isEmpty ||
        dive.dateDepart == DateTime(1970, 1, 1) ||
        dive.dp.isEmpty ||
        dive.nbDiver == 0 ||
        dive.nbPeople == 0) {
      return ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          "La ${dive.title} n'est pas correctement renseignée. Certains champs sont vide",
          textAlign: TextAlign.center,
        ),
        backgroundColor: Colors.red,
      ));
    }
    if (dive.dateDepart.isBefore(weekend.start) ||
        dive.dateDepart.isAfter(weekend.end.add(const Duration(days: 1)))) {
      return ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          "La date de ${dive.title} n'est pas inclus dans la date du week-end",
          textAlign: TextAlign.center,
        ),
        backgroundColor: Colors.red,
      ));
    }
    if ("${userBloc.state.connectedUser!.firstName} ${userBloc.state.connectedUser!.name}" !=
        dive.dp) {
      return ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          "La personne connecté n'est pas le DP de ${dive.title}, seul le DP peut générer le PDF",
          textAlign: TextAlign.center,
        ),
        backgroundColor: Colors.red,
      ));
    }
    final List<DiveGroup> divegroups =
        await isarService.getAllDiveGroupForDive(dive);
    for (var diveGroup in divegroups) {
      if (diveGroup.participants.isEmpty) {
        return ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            "La ${diveGroup.title} de la ${dive.title} est vide. Veuillez la supprimer",
            textAlign: TextAlign.center,
          ),
          backgroundColor: Colors.red,
        ));
      }
      if (diveGroup.divingStop!.isEmpty ||
          diveGroup.dpDeep!.isEmpty ||
          diveGroup.dpTime!.isEmpty ||
          diveGroup.realDeep!.isEmpty ||
          diveGroup.realTime!.isEmpty ||
          (diveGroup.standAlone! == false && diveGroup.supervised == false)) {
        return ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            "Les paramètres de la planquée de ${diveGroup.title} ne sont pas toutes renseignés",
            textAlign: TextAlign.center,
          ),
          backgroundColor: Colors.red,
        ));
      }
    }

    isValided = true;
    if (isValided) {
      final bytes = await generatePdf(dive, context);
      final appDocDir = await getApplicationDocumentsDirectory();
      final appDocPath = appDocDir.path;
      String? resultString = await FileSaver.instance.saveAs(
          name: "Fiche de sécurité du ${weekend.title} - ${dive.title}",
          bytes: bytes,
          filePath: appDocPath,
          ext: "pdf",
          mimeType: MimeType.other);
      if (resultString != null) {
        return ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
            "Le PDF a été correctement généré",
            textAlign: TextAlign.center,
          ),
          backgroundColor: Colors.green,
        ));
      }
    }
    return ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text(
        "Une erreur c'est produite veuillez recommencer",
        textAlign: TextAlign.center,
      ),
      backgroundColor: Colors.red,
    ));
  }

  copyDive(BuildContext context, Weekend weekend, Dive dive) async {
    // 1. Calculer le numéro de plongée (gérer les trous dans la numérotation)
    final existingDives = await isarService.getAllDiveByWeekend(weekend);
    final existingNumbers = existingDives.map((d) {
      final parts = d.title.split(' ');
      return int.tryParse(parts.last) ?? 0;
    }).toList();
    final newNumber = existingNumbers.isEmpty
        ? 1
        : existingNumbers.reduce((a, b) => a > b ? a : b) + 1;

    // 2. Copier tous les DiveGroup avec leurs participants
    List<DiveGroup> newDiveGroups = [];
    for (var diveGroup in dive.divreGroups) {
      DiveGroup newDiveGroup = DiveGroup()
        ..title = diveGroup.title
        ..dpDeep = diveGroup.dpDeep
        ..dpTime = diveGroup.dpTime
        ..realDeep = diveGroup.realDeep
        ..realTime = diveGroup.realTime
        ..standAlone = diveGroup.standAlone
        ..supervised = diveGroup.supervised
        ..divingStop = diveGroup.divingStop
        ..diveIsValided = diveGroup.diveIsValided;

      // Copier la référence vers les participants (pas besoin de dupliquer les participants eux-mêmes)
      newDiveGroup.participants.addAll(diveGroup.participants);

      newDiveGroups.add(newDiveGroup);
    }

    // 3. Créer la nouvelle Dive
    Dive newDive = Dive()
      ..title = "Plongée N° $newNumber"
      ..boat = dive.boat
      ..dateDepart = dive.dateDepart
      ..dp = dive.dp
      ..divingSite = dive.divingSite
      ..nbDiver = dive.nbDiver
      ..nbPeople = dive.nbPeople
      ..captain = dive.captain
      ..instructionDp = dive.instructionDp
      ..weekend.value = weekend
      ..divreGroups.addAll(newDiveGroups);

    // 4. Sauvegarder la Dive
    final saveDiveResult = await isarService.saveDive(weekend, newDive);
    if (!saveDiveResult) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
          "Impossible de copier la plongée : un titre identique existe déjà",
          textAlign: TextAlign.center,
        ),
        backgroundColor: Colors.red,
      ));
      return;
    }

    // 5. Sauvegarder chaque DiveGroup avec le lien vers la nouvelle Dive
    for (var newDiveGroup in newDiveGroups) {
      newDiveGroup.dive.value = newDive;
      await isarService.saveDiveGroup(newDive, newDiveGroup);
    }

    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text(
        "La plongée a été copiée",
        textAlign: TextAlign.center,
      ),
      backgroundColor: Colors.green,
    ));
  }
}

class Home {
  List<Weekend>? weekends;

  Home(this.weekends);

  Home.empty();

  Home copyWith({final List<Weekend>? weekends}) {
    return Home(weekends ?? this.weekends);
  }
}
